//
//  MusicVideos.swift
//  Trop
//

import Foundation
import Observation

/// Knows which songs are music videos, and finds the other version of the song in the player:
/// a song's video, or the song a video belongs to.
@MainActor
@Observable
final class MusicVideos {
    static let shared = MusicVideos()

    private static let songType = "MUSIC_VIDEO_TYPE_ATV"
    /// YouTube Music's search filters.
    private static let songFilter = "EgWKAQIIAWoMEA4QChADEAQQCRAF"
    static let videoFilter = "EgWKAQIQAWoMEA4QChADEAQQCRAF"

    private var counterparts: [String: SongItem] = [:]
    /// The types of songs whose row didn't have one, such as saved songs.
    private var types: [String: String] = [:]
    @ObservationIgnored private var searched: Set<String> = []
    /// Off while the cover of a video without a song is preferred.
    private var showsPicture = true

    private init() {}

    private var isAllowed: Bool { !SettingsStore.shared.hideVideos && !Connectivity.shared.isOffline }

    private func videoType(of song: SongItem) -> String? { song.musicVideoType ?? types[song.videoId] }

    private func isVideo(_ song: SongItem) -> Bool {
        videoType(of: song).map { SongItem.videoTypes.contains($0) } ?? song.isMusicVideo
    }

    /// Whether the song is a video, or has one.
    func hasVideo(_ song: SongItem) -> Bool {
        isAllowed && (isVideo(song) || counterparts[song.videoId] != nil)
    }

    /// Whether the player shows this song's video instead of its cover.
    func showsVideo(_ song: SongItem) -> Bool {
        isAllowed && showsPicture && isVideo(song)
    }

    /// Shows or hides the current song's video. A song and its video can be timed differently,
    /// so switching between them also changes the sound.
    func toggle() {
        guard let song = NowPlaying.shared.currentSong else { return }
        if let other = counterparts[song.videoId], showsVideo(song) || !isVideo(song) {
            showsPicture = true
            NowPlaying.shared.replaceCurrent(with: other)
        } else {
            showsPicture.toggle()
        }
    }

    /// Looks up the song's type when its row didn't have one, then its other version.
    func find(for song: SongItem) async {
        let id = song.videoId
        guard isAllowed, !LocalSong.isLocal(id), !searched.contains(id) else { return }
        guard await loadType(of: song) else { return }
        let isVideo = self.isVideo(song)
        // Podcasts and uploads have no other version.
        guard isVideo || videoType(of: song) == Self.songType else { return }
        guard let others = await searchOthers(for: song, isVideo: isVideo) else { return }
        searched.insert(id)
        guard let other = others.first(where: { isMatch($0, of: song, isVideo: isVideo) }) else { return }
        pair(song, with: other)
    }

    /// Reads the song's type when its row didn't have one.
    /// False when YouTube has none, or the task ended while it waited.
    private func loadType(of song: SongItem) async -> Bool {
        guard videoType(of: song) == nil else { return true }
        let response = try? await InnerTubeClient.tropShared.playerResponse(
            videoId: song.videoId, client: .webRemix, as: PlayerResponse.self
        )
        guard !Task.isCancelled, let found = response?.videoDetails?.musicVideoType else { return false }
        types[song.videoId] = found
        return true
    }

    /// The available results of the other kind: songs for a video, videos for a song.
    /// Nil when the search failed or the task ended while it waited.
    private func searchOthers(for song: SongItem, isVideo: Bool) async -> [SongItem]? {
        let query = "\(SongTitle.display(song.title)) \(song.artistNamesDisplay)"
        guard let answer = try? await InnerTubeClient.tropShared.search(
            query: query, params: isVideo ? Self.songFilter : Self.videoFilter, client: .webRemix
        ), !Task.isCancelled else { return nil }
        return SearchParser.parseSearchResults(from: answer).flatMap(\.items).compactMap { item in
            guard case .song(let other) = item, other.isAvailable, other.isMusicVideo != isVideo else { return nil }
            return other
        }
    }

    /// `VideoMatch` takes the song first and the video second.
    private func isMatch(_ other: SongItem, of song: SongItem, isVideo: Bool) -> Bool {
        isVideo
            ? VideoMatch.isSameSong(other.matchTrack, video: song.matchTrack)
            : VideoMatch.isSameSong(song.matchTrack, video: other.matchTrack)
    }

    /// Remembers each version as the other's counterpart.
    private func pair(_ song: SongItem, with found: SongItem) {
        var other = found
        var original = song
        original.musicVideoType = videoType(of: song)
        // It stands in for the song in this queue, so it keeps its place there.
        other.playlistId = song.playlistId
        counterparts[song.videoId] = other
        counterparts[other.videoId] = original
        searched.insert(other.videoId)
    }
}

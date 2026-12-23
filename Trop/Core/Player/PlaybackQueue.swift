//
//  PlaybackQueue.swift
//  Trop
//
// Created by 686udjie on 12/09/2026.
//

import Foundation

/// Shared queue setup + resolve-and-play flows used by every tap-to-play site.
/// Each entry sets the queue on `NowPlaying` and resolves the stream via
/// `PlaybackManager`, logging failures instead of going silent.
@MainActor
enum PlaybackQueue {
    /// Plays `songs[startIndex]` (clamped). Used by detail play-all / play-song.
    /// `unshuffled` is the list's own order, for a queue that starts shuffled.
    static func play(
        _ songs: [SongItem], startIndex: Int = 0, isRadio: Bool = false, unshuffled: [SongItem]? = nil,
        log: AppLogger, context: String
    ) {
        let (songs, start) = PlayQueue.available(songs, startIndex: startIndex)
        guard !songs.isEmpty else { return }
        // Offline, the first downloaded song from there on starts. With none, what is playing goes on.
        guard let index = PlayQueue.playableIndex(in: songs, after: start - 1, step: 1, canPlay: { $0.isPlayable }) else { return }
        let first = songs[index]
        guard SwitchFade.shared.pick(first.videoId) else { return }
        NowPlaying.shared.setQueue(
            songs, startIndex: index, isRadio: isRadio, unshuffled: unshuffled?.filter(\.isAvailable)
        )
        loggedTask(log, "\(context) failed") {
            do {
                try await PlaybackManager.shared.resolveAndPlay(videoId: first.videoId)
            } catch let error as URLError where !error.isCancellation {
                if NowPlaying.shared.currentSong?.videoId == first.videoId {
                    NowPlaying.shared.skipFailedSong(after: error)
                }
                throw error
            }
        }
    }

    /// Shuffled variant of `play(_:startIndex:)`.
    static func playShuffled(_ songs: [SongItem], log: AppLogger, context: String) {
        guard !songs.isEmpty else { return }
        play(songs.shuffled(), unshuffled: songs, log: log, context: context)
    }

    /// Plays `song`, reusing `songs` as the queue when it contains it.
    static func play(_ song: SongItem, in songs: [SongItem], log: AppLogger, context: String) {
        guard song.isPlayable else { return }
        if let index = songs.firstIndex(where: { $0.videoId == song.videoId }) {
            play(songs, startIndex: index, log: log, context: context)
        } else {
            play([song], log: log, context: context)
        }
    }

    /// Starts a radio queue for `song`: plays it first unless already current,
    /// then replaces the queue with the fetched radio. Used by the song and
    /// player "Start Radio" menu actions.
    static func startRadio(for song: SongItem, options: RadioOptions = .default) {
        guard song.isAvailable else { return }
        let isCurrentSong = NowPlaying.shared.videoId == song.videoId
        if !isCurrentSong, SwitchFade.shared.pick(song.videoId) {
            NowPlaying.shared.setQueue([song], startIndex: 0)
            Task { try? await PlaybackManager.shared.resolveAndPlay(videoId: song.videoId) }
        }
        let np = NowPlaying.shared
        let bloomId = np.radioBloom.id + 1
        np.radioBloom = RadioBloomEvent(id: bloomId, isLoading: true)
        Task {
            defer { if np.radioBloom.id == bloomId { np.radioBloom.isLoading = false } }
            guard let radio = try? await PersonalizationService.shared.fetchRadio(videoId: song.videoId, options: options),
                  radio.songs.count > 1 else { return }
            guard np.videoId == song.videoId else { return }
            let (songs, index) = PlayQueue.available(preservingArtists(radio.songs, over: np.queueSongs), startIndex: radio.currentIndex)
            np.replaceWithRadio(songs, currentIndex: index)
            let upcoming = np.queueSongs.dropFirst(np.queueIndex + 1)
            np.radioBloom.covers = upcoming.prefix(RadioBloomEvent.orbCount).map(\.thumbnailUrl)
            np.radioBloom.addedCount = upcoming.count
        }
    }

    /// Plays a single song, then continues with its radio queue when available.
    /// Used by Home/Search/Explore tap-to-play.
    static func playSingleWithRadio(_ song: SongItem, log: AppLogger) {
        guard song.isPlayable, SwitchFade.shared.pick(song.videoId) else { return }
        NowPlaying.shared.setQueue([song], startIndex: 0)
        Task { @MainActor in
            // Asked for while the song loads, so Up Next fills sooner.
            async let fetched = PersonalizationService.shared.fetchRadio(videoId: song.videoId)
            do {
                try await PlaybackManager.shared.resolveAndPlay(videoId: song.videoId)
            } catch {
                log.error("Playback failed: \(error)")
                return
            }
            guard let radio = try? await fetched,
                  radio.songs.count > 1,
                  NowPlaying.shared.videoId == song.videoId else { return }
            let (songs, index) = PlayQueue.available(preservingArtists(radio.songs, over: NowPlaying.shared.queueSongs), startIndex: radio.currentIndex)
            NowPlaying.shared.replaceWithRadio(songs, currentIndex: index)
        }
    }

    private static func preservingArtists(_ songs: [SongItem], over current: [SongItem]) -> [SongItem] {
        guard !current.isEmpty else { return songs }
        let existingById = Dictionary(current.map { ($0.videoId, $0) }, uniquingKeysWith: { first, _ in first })
        return songs.map { song in
            guard let old = existingById[song.videoId], old.artists.count > song.artists.count else { return song }
            var merged = song
            merged.artists = old.artists
            return merged
        }
    }
}

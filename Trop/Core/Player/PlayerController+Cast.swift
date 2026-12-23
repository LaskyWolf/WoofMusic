//
//  PlayerController+Cast.swift
//  Trop
//
//  Created by 686udjie on 11/12/2026.
//

import Combine
import Foundation
import Libmpv

/// Playback while a Cast device plays in place of mpv
extension PlayerController {
    /// Sends a song to the Cast device instead of mpv; title and artist come from NowPlaying, set by `play`
    func playOnCast(url: URL, videoId: String?, duration: TimeInterval?, thumbnailUrl: String?, startAt: TimeInterval) async {
        let np = NowPlaying.shared
        guard let videoId else {
            Log.cast.error("Can't cast a song without a videoId")
            return
        }
        var streamURL = url
        if !url.isCastable {
            // Downloads live on the phone, so the device gets the stream
            guard let result = try? await PlaybackManager.shared.resolve(videoId: videoId),
                  let network = URL(string: result.streamUrl), network.isCastable else {
                Log.cast.error("No stream to cast for downloaded videoId=\(videoId)")
                np.isLoadingTrack = false
                np.isPlaying = false
                return
            }
            streamURL = network
        }
        guard CastController.shared.isCasting, np.videoId == videoId else { return }
        let item = CastItem(
            videoId: videoId,
            url: streamURL,
            title: np.title,
            artist: np.artist,
            artworkURL: CastItem.artworkURL(videoId: videoId, thumbnailUrl: thumbnailUrl),
            duration: duration
        )
        CastController.shared.load(item, startAt: startAt, autoplay: desiredPlaying)
        playState.send(desiredPlaying ? .playing : .paused)
        np.isLoadingTrack = false
        np.isPlaying = desiredPlaying
        np.currentTime = startAt
        np.duration = max(0, duration ?? 0)
        Task { await PlaybackStateService.shared.setPlaying(desiredPlaying) }
        setNowPlayingMetadata()
    }

    /// Loads NowPlaying's song on the Cast device
    func castCurrentSong(startAt: TimeInterval, autoplay: Bool) {
        let np = NowPlaying.shared
        guard let song = np.currentSong, song.videoId == np.videoId else { return }
        Task {
            guard let item = await CastItem.resolve(song) else { return }
            guard CastController.shared.isCasting, np.videoId == song.videoId else { return }
            CastController.shared.load(item, startAt: startAt, autoplay: autoplay)
        }
    }

    /// Moves what's playing to the Cast device that just connected
    func handOffToCast() {
        let np = NowPlaying.shared
        let wasPlaying = desiredPlaying
        let position = np.currentTime
        Crossfade.shared.reset(reason: "cast")
        withMpv { mpv in
            var flag: Int32 = 1
            mpv_set_property(mpv, "pause", MPV_FORMAT_FLAG, &flag)
        }
        guard np.videoId != nil else { return }
        castCurrentSong(startAt: position, autoplay: wasPlaying)
    }

    /// The device played or paused, by itself or from another sender
    func castStateChanged(isPlaying: Bool) {
        let state: State = isPlaying ? .playing : .paused
        guard playState.value != state || NowPlaying.shared.isPlaying != isPlaying else { return }
        desiredPlaying = isPlaying
        playState.send(state)
        NowPlaying.shared.isPlaying = isPlaying
        Task { await PlaybackStateService.shared.setPlaying(isPlaying) }
        updateNowPlayingProgress()
    }

    /// Picks the song back up on the phone, paused where the device left off
    func takeBackFromCast(at position: TimeInterval) {
        let np = NowPlaying.shared
        guard let current = np.videoId else {
            setPaused(true)
            return
        }
        if currentVideoId == current, pendingVideoId == nil {
            // mpv still holds this song, paused since the hand-off
            setPaused(true)
            seek(to: position)
        } else {
            resumeOnLoad(videoId: current, at: position)
            np.playCurrentSong(logContext: "castEnded", startsPaused: true)
        }
    }
}

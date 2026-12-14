//
//  NowPlaying+Progress.swift
//  Trop
//

import Combine
import Foundation
import Observation
import Nuke
import SwiftUI

extension NowPlaying {
    func preloadNextTrack() {
        guard let nextId = nextSong?.videoId, !DownloadManager.shared.downloadedIds.contains(nextId) else { return }
        Task {
            do {
                _ = try await PlaybackManager.shared.resolve(videoId: nextId)
                Log.nowPlaying.debug("Pre-resolved next track: \(nextId)")
            } catch where !error.isCancellation {
                // Optional: the song resolves again when it is played.
                Log.nowPlaying.notice("Pre-resolve failed: \(error)")
            } catch {}
        }
    }

    func startTimer() {
        stopTimer()
        // Add to `.common` so progress keeps updating while the user scrolls
        // or drags the slider (the default mode pauses the timer).
        // The timer is on the main run loop, so the tick runs inline instead
        // of allocating and scheduling a Task four times a second.
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.timerTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @MainActor
    private func timerTick() {
        // Also writes currentTime and duration.
        PlayerController.shared.updateNowPlayingProgress(onlyIfDrifted: true)
        checkForStall()
        // The Cast device plays its queued songs back to back, with no crossfade.
        if !CastController.shared.isCasting { Crossfade.shared.tick() }
        SponsorBlock.shared.tick()
        ListenBrainz.shared.tick()
        if let videoId, duration >= 600 || musicVideoType == "MUSIC_VIDEO_TYPE_PODCAST_EPISODE" {
            let vid = videoId
            let pos = currentTime
            let dur = duration
            Task {
                await EpisodePlaybackStore.shared.savePosition(videoId: vid, position: pos, duration: dur)
            }
        }
    }

    func stopTimer() {
        timer?.invalidate()
        timer = nil
        stallWatch = nil
    }

    /// A song that should play but stopped moving (a stream that stopped
    /// sending data): reload it from where it stands.
    private func checkForStall() {
        // Only a deck that says it plays can stall; a pause (user or interruption) is not one.
        let player = PlayerController.shared
        // The Cast device buffers and reports its own failures.
        guard !isLoadingTrack, !player.isCrossfading, !CastController.shared.isCasting,
              player.playState.value == .playing, let videoId else {
            stallWatch = nil
            return
        }
        guard let watch = stallWatch, watch.position == currentTime else {
            stallWatch = (currentTime, Date())
            return
        }
        guard Date().timeIntervalSince(watch.since) >= Self.stallTimeout else { return }
        stallWatch = nil
        Log.nowPlaying.notice("Playback stalled for \(Int(Self.stallTimeout))s, reloading \(videoId)")
        recoverFromPlaybackFailure(videoId: videoId)
    }
}
